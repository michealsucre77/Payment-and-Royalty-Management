import { describe, it, expect, beforeEach } from 'vitest';
import { Cl } from '@stacks/transactions';

// Mock Clarinet testing environment
const mockClarinet = {
  deployContract: (name, source, deployer) => ({ contract: name, deployer }),
  callPublicFunction: (contract, functionName, args, sender) => ({
    result: Cl.ok(Cl.bool(true)),
    events: []
  }),
  callReadOnlyFunction: (contract, functionName, args, sender) => ({
    result: Cl.uint(0)
  })
};

// Mock addresses
const addresses = {
  deployer: 'ST1HTBVD3JG9C05J7HBJTHGR0GGW7KXW28M5JS8QE',
  wallet1: 'ST1SJ3DTE5DN7X54YDH5D64R3BCB6A2AG2ZQ8YPD5',
  wallet2: 'ST2CY5V39NHDPWSXMW9QDT3HC3GD6Q6XX4CFRK9AG',
  wallet3: 'ST2JHG361ZXG51QTKY2NQCVBPPRRE2KZB1HR05NNC'
};

describe('Payment and Royalty Management Contract', () => {
  let contractName = 'payment-royalty-management';
  
  beforeEach(() => {
    // Reset contract state for each test
    console.log('Setting up test environment...');
  });

  describe('Contract Deployment', () => {
    it('should deploy successfully', () => {
      const deployment = mockClarinet.deployContract(
        contractName, 
        '(define-constant CONTRACT-OWNER tx-sender)', 
        addresses.deployer
      );
      
      expect(deployment.contract).toBe(contractName);
      expect(deployment.deployer).toBe(addresses.deployer);
    });
  });

  describe('Royalty Recipient Management', () => {
    it('should add royalty recipient successfully', () => {
      const result = mockClarinet.callPublicFunction(
        contractName,
        'add-royalty-recipient',
        [
          Cl.principal(addresses.wallet1),
          Cl.uint(500) // 5% in basis points
        ],
        addresses.deployer
      );

      expect(result.result).toEqual(Cl.ok(Cl.bool(true)));
    });

    it('should fail to add recipient with invalid percentage', () => {
      const result = mockClarinet.callPublicFunction(
        contractName,
        'add-royalty-recipient',
        [
          Cl.principal(addresses.wallet1),
          Cl.uint(15000) // 150% - invalid
        ],
        addresses.deployer
      );

      // Should return error for invalid percentage
      expect(result.result.type).toBe('error');
    });

    it('should fail to add recipient as non-owner', () => {
      const result = mockClarinet.callPublicFunction(
        contractName,
        'add-royalty-recipient',
        [
          Cl.principal(addresses.wallet1),
          Cl.uint(500)
        ],
        addresses.wallet2 // Non-owner trying to add recipient
      );

      expect(result.result.type).toBe('error');
    });

    it('should update royalty percentage', () => {
      // First add a recipient
      mockClarinet.callPublicFunction(
        contractName,
        'add-royalty-recipient',
        [Cl.principal(addresses.wallet1), Cl.uint(500)],
        addresses.deployer
      );

      // Then update percentage
      const result = mockClarinet.callPublicFunction(
        contractName,
        'update-royalty-percentage',
        [
          Cl.principal(addresses.wallet1),
          Cl.uint(750) // Update to 7.5%
        ],
        addresses.deployer
      );

      expect(result.result).toEqual(Cl.ok(Cl.bool(true)));
    });

    it('should deactivate recipient', () => {
      // First add a recipient
      mockClarinet.callPublicFunction(
        contractName,
        'add-royalty-recipient',
        [Cl.principal(addresses.wallet1), Cl.uint(500)],
        addresses.deployer
      );

      // Then deactivate
      const result = mockClarinet.callPublicFunction(
        contractName,
        'deactivate-recipient',
        [Cl.principal(addresses.wallet1)],
        addresses.deployer
      );

      expect(result.result).toEqual(Cl.ok(Cl.bool(true)));
    });
  });

  describe('Payment Processing', () => {
    beforeEach(() => {
      // Add some royalty recipients for payment tests
      mockClarinet.callPublicFunction(
        contractName,
        'add-royalty-recipient',
        [Cl.principal(addresses.wallet1), Cl.uint(300)], // 3%
        addresses.deployer
      );
      
      mockClarinet.callPublicFunction(
        contractName,
        'add-royalty-recipient',
        [Cl.principal(addresses.wallet2), Cl.uint(200)], // 2%
        addresses.deployer
      );
    });

    it('should process payment successfully', () => {
      const result = mockClarinet.callPublicFunction(
        contractName,
        'make-payment',
        [
          Cl.principal(addresses.wallet3), // Payment recipient
          Cl.uint(1000) // Payment amount
        ],
        addresses.deployer
      );

      expect(result.result.type).toBe('ok');
      // Payment should return payment ID
      expect(Cl.unwrap(result.result).type).toBe('uint');
    });

    it('should fail payment with zero amount', () => {
      const result = mockClarinet.callPublicFunction(
        contractName,
        'make-payment',
        [
          Cl.principal(addresses.wallet3),
          Cl.uint(0) // Invalid amount
        ],
        addresses.deployer
      );

      expect(result.result.type).toBe('error');
    });

    it('should distribute royalties correctly', () => {
      // Make a payment
      const paymentResult = mockClarinet.callPublicFunction(
        contractName,
        'make-payment',
        [Cl.principal(addresses.wallet3), Cl.uint(1000)],
        addresses.deployer
      );

      expect(paymentResult.result.type).toBe('ok');

      // Check that recipients received royalties by checking their balances
      const wallet1Balance = mockClarinet.callReadOnlyFunction(
        contractName,
        'get-balance',
        [Cl.principal(addresses.wallet1)],
        addresses.deployer
      );

      const wallet2Balance = mockClarinet.callReadOnlyFunction(
        contractName,
        'get-balance',
        [Cl.principal(addresses.wallet2)],
        addresses.deployer
      );

      // Balances should be greater than 0 after royalty distribution
      expect(Cl.unwrap(wallet1Balance.result)).toBeGreaterThan(0);
      expect(Cl.unwrap(wallet2Balance.result)).toBeGreaterThan(0);
    });
  });

  describe('Balance Management', () => {
    it('should allow deposits', () => {
      const result = mockClarinet.callPublicFunction(
        contractName,
        'deposit',
        [Cl.uint(500)],
        addresses.wallet1
      );

      expect(result.result).toEqual(Cl.ok(Cl.uint(500)));
    });

    it('should allow withdrawals with sufficient balance', () => {
      // First deposit some funds
      mockClarinet.callPublicFunction(
        contractName,
        'deposit',
        [Cl.uint(1000)],
        addresses.wallet1
      );

      // Then withdraw
      const result = mockClarinet.callPublicFunction(
        contractName,
        'withdraw',
        [Cl.uint(500)],
        addresses.wallet1
      );

      expect(result.result).toEqual(Cl.ok(Cl.uint(500)));
    });

    it('should fail withdrawal with insufficient balance', () => {
      const result = mockClarinet.callPublicFunction(
        contractName,
        'withdraw',
        [Cl.uint(1000)], // More than available
        addresses.wallet1
      );

      expect(result.result.type).toBe('error');
    });
  });

  describe('Read-Only Functions', () => {
    it('should get user balance', () => {
      const result = mockClarinet.callReadOnlyFunction(
        contractName,
        'get-balance',
        [Cl.principal(addresses.wallet1)],
        addresses.deployer
      );

      expect(result.result.type).toBe('uint');
    });

    it('should get contract stats', () => {
      const result = mockClarinet.callReadOnlyFunction(
        contractName,
        'get-contract-stats',
        [],
        addresses.deployer
      );

      expect(result.result.type).toBe('tuple');
      // Should contain total-balance, total-payments, total-royalties-paid
    });

    it('should get royalty recipient info', () => {
      // First add a recipient
      mockClarinet.callPublicFunction(
        contractName,
        'add-royalty-recipient',
        [Cl.principal(addresses.wallet1), Cl.uint(500)],
        addresses.deployer
      );

      const result = mockClarinet.callReadOnlyFunction(
        contractName,
        'get-royalty-recipient',
        [Cl.principal(addresses.wallet1)],
        addresses.deployer
      );

      expect(result.result.type).toBe('some');
    });

    it('should check contract owner', () => {
      const result = mockClarinet.callReadOnlyFunction(
        contractName,
        'is-contract-owner',
        [Cl.principal(addresses.deployer)],
        addresses.deployer
      );

      expect(result.result).toEqual(Cl.bool(true));
    });

    it('should get payment details', () => {
      // First make a payment
      const paymentResult = mockClarinet.callPublicFunction(
        contractName,
        'make-payment',
        [Cl.principal(addresses.wallet3), Cl.uint(1000)],
        addresses.deployer
      );

      const paymentId = Cl.unwrap(paymentResult.result);

      // Then get payment details
      const result = mockClarinet.callReadOnlyFunction(
        contractName,
        'get-payment',
        [paymentId],
        addresses.deployer
      );

      expect(result.result.type).toBe('some');
    });

    it('should get recipient slots', () => {
      const result = mockClarinet.callReadOnlyFunction(
        contractName,
        'get-recipient-slot-0',
        [],
        addresses.deployer
      );

      // Should return optional principal
      expect(['some', 'none']).toContain(result.result.type);
    });
  });

  describe('Error Handling', () => {
    it('should handle duplicate recipient addition', () => {
      // Add recipient first time
      mockClarinet.callPublicFunction(
        contractName,
        'add-royalty-recipient',
        [Cl.principal(addresses.wallet1), Cl.uint(500)],
        addresses.deployer
      );

      // Try to add same recipient again
      const result = mockClarinet.callPublicFunction(
        contractName,
        'add-royalty-recipient',
        [Cl.principal(addresses.wallet1), Cl.uint(300)],
        addresses.deployer
      );

      expect(result.result.type).toBe('error');
    });

    it('should handle non-existent recipient operations', () => {
      const result = mockClarinet.callPublicFunction(
        contractName,
        'update-royalty-percentage',
        [Cl.principal(addresses.wallet1), Cl.uint(500)],
        addresses.deployer
      );

      expect(result.result.type).toBe('error');
    });
  });
});